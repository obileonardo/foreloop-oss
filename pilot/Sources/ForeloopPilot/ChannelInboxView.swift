import ForeloopCore
import SwiftUI

struct ChannelInboxView: View {
    let store: ChannelStore
    let channel: ChannelStore.Channel
    let members: [AgentProfile]
    let style: WorkspaceStyle
    @State private var recipient: UUID?
    @State private var entries: [ChannelStore.InboxEntry] = []
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        VStack(spacing: 0) {
            if !members.isEmpty {
                WorkspacePicker(label: "Recipient", selection: $recipient, options: members.map { .init(value: Optional($0.id), title: $0.name) }, showsLabel: true)
                    .fixedSize().modifier(PageColumn())
            }
            if let error {
                SheetNote(error, alert: true).modifier(PageColumn())
                Spacer(minLength: 0)
            } else if loading {
                WorkspaceProgress(label: "Reading inbox…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                Group {
                    if members.isEmpty {
                        WorkspaceEmpty(icon: .agents, title: "No members yet", message: "Add a Channel member to receive assignments.") { EmptyView() }
                    } else {
                        WorkspaceEmpty(icon: .done, title: "No unread messages", message: "Tasks and results sent to this agent wait here until it reads them.") { EmptyView() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { messages }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: members.map(\.id), initial: true) { _, ids in
            if !ids.contains(where: { $0 == recipient }) { recipient = ids.first }
        }
        .task(id: recipient) { await readInbox() }
    }

    private var messages: some View {
        WorkspaceScroll {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(entries) { entry in
                    WorkspaceRule(.quiet)
                    HStack(alignment: .top, spacing: Gap.inside) {
                        VStack(alignment: .leading, spacing: Gap.tight) {
                            HStack(spacing: Gap.close) {
                                Text(verbatim: InterfaceLanguage.text(entry.kind == .assignment ? "Assigned task" : "Run result"))
                                    .font(style.uiFont(.text, weight: .semibold))
                                Text(entry.date, format: .dateTime.month().day().hour().minute())
                                    .font(style.uiFont(.label)).foregroundStyle(style.secondary).monospacedDigit()
                            }
                            Text(verbatim: entry.text).font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text))
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: Gap.close)
                        WorkspaceButton("Mark Read", size: .small) { acknowledge(entry) }
                            .controls(about: entry.text)
                            .accessibilityHint(InterfaceLanguage.text("Removes this message from the unread inbox"))
                    }
                    .padding(.vertical, Gap.inside)
                }
                WorkspaceRule(.quiet)
            }
            .frame(maxWidth: style.grid.content)
            .padding(.horizontal, style.compact ? style.gaps.group : style.gaps.page).padding(.bottom, style.gaps.group)
            .frame(maxWidth: .infinity)
        }
    }

    private func readInbox() async {
        entries = []
        error = nil
        guard let recipient else { loading = false; return }
        loading = true
        do {
            var batch = try await Task.detached { try store.inbox(for: recipient, in: channel) }.value
            var cursor: Int64 = 0
            while !Task.isCancelled, self.recipient == recipient {
                loading = false
                entries.append(contentsOf: batch)
                if let last = batch.last { cursor = last.id }
                batch = try await store.waitForInbox(for: recipient, in: channel, after: cursor)
            }
        } catch {
            if !Task.isCancelled, self.recipient == recipient { self.error = error.localizedDescription; loading = false }
        }
    }

    private func acknowledge(_ entry: ChannelStore.InboxEntry) {
        guard let recipient else { return }
        Task {
            do {
                try await Task.detached { try store.acknowledgeInbox(entry.id, for: recipient, in: channel) }.value
                if self.recipient == recipient { entries.removeAll { $0.id == entry.id } }
            } catch { if self.recipient == recipient { self.error = error.localizedDescription } }
        }
    }
}
