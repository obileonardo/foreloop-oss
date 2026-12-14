import ForeloopCore
import SwiftUI

struct ChannelDiscussionView: View {
    typealias Item = ChannelStore.DiscussionItem
    let agents: [AgentProfile]
    let items: [Item]
    let style: WorkspaceStyle
    @Binding var draft: String
    @Binding var parent: Item?
    let showOlder: (() -> Void)?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        if let showOlder {
                            Button(InterfaceLanguage.text("Earlier activity"), action: showOlder).quietButton(style)
                        }
                        if items.isEmpty {
                            Text(InterfaceLanguage.text("Tasks, replies and handoffs will appear here."))
                                .foregroundStyle(style.secondary)
                        }
                        ForEach(items) { item in
                            row(item).id(item.id)
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 15)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: items.last?.id) { _, id in
                    if let id, items.last?.kind == .note { reader.scrollTo(id, anchor: .bottom) }
                }
            }
            .background(style.terminal)
            SurfaceRule(style: style)
            if let parent {
                HStack {
                    quote(parent.text.isEmpty ? title(parent) : parent.text)
                    Spacer()
                    WorkspaceIconButton(icon: .close, label: InterfaceLanguage.text("Cancel reply"), style: style,
                                        size: 24) { self.parent = nil }
                }
                .padding(.horizontal, 13).padding(.vertical, 5)
                .background(style.collaborationFill.opacity(0.08))
            }
            TextEditor(text: $draft).font(style.uiFont(size: 13)).scrollContentBackground(.hidden)
                .accessibilityLabel(InterfaceLanguage.text("Channel note")).accessibilityIdentifier("channel.note")
                .focused($editing)
                .padding(style.onCRT ? 6 : 8).frame(height: style.onCRT ? 46 : 56).background(style.terminal)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty && !editing {
                        Text(InterfaceLanguage.text("Channel note"))
                            .font(style.uiFont(size: 13)).foregroundStyle(style.secondary)
                            .padding(.horizontal, style.onCRT ? 11 : 13).padding(.top, style.onCRT ? 7 : 9)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .overlay { Rectangle().strokeBorder(editing ? style.collaborationFill : style.border, lineWidth: 1) }
                .padding(.horizontal, 12).padding(.top, 8)
            Text(InterfaceLanguage.text("Add note saves locally. Send asks the listed agents. Reply to a completed run to share its answer."))
                .font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 26)
        }
        .font(style.uiFont(size: 12))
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
        Text(verbatim: text).font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
            .lineLimit(2).padding(.leading, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.collaborationFill.opacity(0.055))
            .overlay(alignment: .leading) { Rectangle().fill(style.accent).frame(width: 2) }
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let agent = agents.first(where: { $0.id == item.agent }) {
                AgentPortrait(portrait: agent.displayedPortrait, style: style, size: 32)
            } else {
                CapsaGlyph(icon: item.kind == .note ? .channel : .activity, style: style.look.icons, size: 15)
                    .foregroundStyle(style.collaborationInk)
                    .frame(width: 30, height: 30).background(style.collaborationFill).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(verbatim: title(item)).font(style.uiFont(size: 12.5, weight: .semibold)).lineLimit(1)
                    if let status = item.status {
                        Text(InterfaceLanguage.text(status)).font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                    }
                    Spacer()
                    Text(item.date, format: .dateTime.month().day().hour().minute())
                        .foregroundStyle(style.secondary).font(style.uiFont(size: 11))
                    Button(InterfaceLanguage.text("Reply")) {
                        InterfaceSounds.shared.play(.reply)
                        parent = item
                        editing = true
                    }
                    .quietButton(style).accessibilityIdentifier("reply." + item.id)
                }
                if let source = item.quote, !source.isEmpty { quote(source) }
                if !item.text.isEmpty {
                    Text(verbatim: item.text).font(style.uiFont(size: 13)).textSelection(.enabled)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
