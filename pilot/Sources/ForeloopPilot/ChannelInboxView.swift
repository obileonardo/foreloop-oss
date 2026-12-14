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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                WorkspaceMenuPicker(label: "Recipient", selection: $recipient,
                                    options: members.map { .init(value: Optional($0.id), title: $0.name) }, style: style)
                    .fixedSize().disabled(members.isEmpty)
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 40)
            SurfaceRule(style: style)
            if let error {
                Text(verbatim: error).foregroundStyle(style.alert).padding(12)
            } else if entries.isEmpty {
                Text(members.isEmpty ? "Add a Channel member to receive assignments." : loading ? "Reading inbox…" : "No unread messages.")
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary).padding(12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(entries) { entry in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(entry.kind == .assignment ? "Assigned task" : "Run result")
                                        .font(style.uiFont(size: 12, weight: .semibold))
                                    Spacer()
                                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                                }
                                Text(verbatim: entry.text).font(style.uiFont(size: 12)).textSelection(.enabled)
                                Button("Mark Read") { acknowledge(entry) }
                                    .accessibilityHint("Removes this message from the unread inbox")
                            }
                            .padding(12)
                            SurfaceRule(style: style)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: members.map(\.id), initial: true) { _, ids in
            if !ids.contains(where: { $0 == recipient }) { recipient = ids.first }
        }
        .task(id: recipient) { await readInbox() }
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
