import AppKit
import ForeloopCore
import GhosttyTerminal
import SwiftUI

/// A selection and its draft belong to the terminal they came from, including in splits.
@MainActor
final class PaneSelection: ObservableObject {
    struct Receipt {
        let copied: Bool
        let candidate: TerminalQuote?
        let oversized: Bool
        let anchor: CGPoint?
        var note: String?
    }
    /// Stays until it is answered or the pane closes.
    struct FreshStart {
        let note: String
        let start: @MainActor () -> Void
    }
    @Published private(set) var receipt: Receipt?
    @Published var freshStart: FreshStart?
    @Published private(set) var quote: TerminalQuote?
    @Published var reply = ""
    @Published var blocked = false
    @Published private(set) var unavailable = false
    private var expiry: Task<Void, Never>?

    nonisolated init() {}

    func show(_ text: String, copied: Bool, canQuote: Bool, anchor: CGPoint? = nil) {
        dismissReceipt()
        guard quote == nil, copied || canQuote else { return }
        let candidate = canQuote ? TerminalQuote(text) : nil
        let oversized = canQuote && text.utf8.count > TerminalQuote.limit
        guard copied || candidate != nil || oversized else { return }
        receipt = Receipt(copied: copied, candidate: candidate, oversized: oversized, anchor: anchor)
        // Keep the action available until further input, another selection or explicit dismissal.
        if candidate == nil { expire(after: oversized ? 5 : 2) }
    }

    func explainMouseCapture() {
        explain(InterfaceLanguage.text("Hold Shift while dragging to select text in an app that uses the mouse."), for: 5)
    }

    func explain(_ note: String, for seconds: Int) {
        guard quote == nil else { return }
        dismissReceipt()
        receipt = Receipt(copied: false, candidate: nil, oversized: false, anchor: nil, note: note)
        expire(after: seconds)
    }

    private func expire(after seconds: Int) {
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.dismissReceipt() }
        }
    }

    func dismissReceipt() {
        guard receipt != nil else { return }
        expiry?.cancel()
        expiry = nil
        receipt = nil
    }

    func begin(_ text: String) {
        guard let candidate = TerminalQuote(text), quote == nil else { return }
        dismissReceipt()
        quote = candidate
        InterfaceSounds.shared.play(.quote)
    }

    func cancel() {
        quote = nil
        reply = ""
        unavailable = false
        blocked = false
    }

    @discardableResult
    func insert(into pane: TerminalPane) -> Bool {
        guard let message = quote?.message(reply: reply, singleLine: blocked) else { return false }
        blocked = false
        guard self === pane.selection, pane.runsAgent, pane.state.isSurfaceVisible,
              let view = pane.state.attachedPlatformView as? ForeloopTerminalView,
              let window = view.window, view.insertQuote(message) else {
            unavailable = !blocked
            return false
        }
        cancel()
        InterfaceSounds.shared.play(.insertReply)
        window.makeFirstResponder(view)
        return true
    }
}

struct SelectionReplyBar: View {
    @ObservedObject var selection: PaneSelection
    let pane: TerminalPane
    let name: String
    let style: WorkspaceStyle
    @FocusState private var editing: Bool

    var body: some View {
        Group {
            if let quote = selection.quote {
                ViewThatFits(in: .vertical) {
                    editor(quote).fixedSize(horizontal: false, vertical: true)
                    ScrollView { editor(quote) }
                }
                .accessibilityElement(children: .contain)
                .padding(Gap.inside).frame(maxWidth: style.grid.sheet)
                .background { CardFace(list: true) }
                .padding(Gap.inside)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let receipt = selection.receipt {
                SelectionActionPlacement(anchor: receipt.candidate == nil ? nil : receipt.anchor) {
                    receiptBar(receipt)
                }
            }
        }
        .font(style.uiFont(.text))
        .foregroundStyle(style.ink)
    }

    @ViewBuilder private func receiptBar(_ receipt: PaneSelection.Receipt) -> some View {
        if let candidate = receipt.candidate {
            HStack(spacing: Gap.tight) {
                WorkspaceButton("Quote Reply", role: .primary, size: .small) { selection.begin(candidate.text) }
                    .workspaceHelp("Quote Reply", shortcut: "⇧⌘R")
                    .layoutPriority(1)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Gap.close) {
                        Text(verbatim: "⇧⌘R").accessibilityHidden(true)
                        if receipt.copied { copied }
                    }
                    if receipt.copied { copied }
                    Color.clear.frame(width: 0, height: 0)
                }
                .font(style.uiFont(.label)).foregroundStyle(style.secondary).padding(.horizontal, Gap.tight)
                WorkspaceIconButton(icon: .close, label: "Close", size: .small) { selection.dismissReceipt() }
            }
            .padding(Gap.tight)
            .background { CardFace(list: true) }
            .accessibilityElement(children: .contain)
        } else if let note = receipt.note {
            WorkspaceNotice(text: note, icon: .alert, alert: true, onClose: { selection.dismissReceipt() }) { EmptyView() }
        } else if receipt.oversized {
            WorkspaceNotice(text: InterfaceLanguage.text("Select up to 32 KB to quote.")) { EmptyView() }
        } else if receipt.copied {
            WorkspaceNotice(text: InterfaceLanguage.text("Copied")) { EmptyView() }
        }
    }

    private var copied: some View { Text(verbatim: InterfaceLanguage.text("Copied")) }

    private func editor(_ quote: TerminalQuote) -> some View {
        VStack(alignment: .leading, spacing: Gap.close) {
            SectionTitle(InterfaceLanguage.format("Reply to %@", name))
            ScrollView {
                Text(verbatim: quote.text)
                    .font(style.monoFont(.label))
                    .foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Gap.inside)
            }
            .frame(height: quote.text.count < 55 && !quote.text.contains("\n") ? 20 : 54)
            .quoteMark(style)
            WorkspaceField("Write a reply", text: $selection.reply, lines: 1...4)
                .focused($editing)
                .onExitCommand { cancel() }
                .onAppear { editing = true }
            HStack(spacing: Gap.close) {
                SheetStatus(selection.blocked ? "This session would submit new lines. Replace them with ↵ to keep editing."
                                : selection.unavailable ? "This session is unavailable." : InterfaceLanguage.format("Review in %@ before sending.", name),
                            alert: selection.blocked || selection.unavailable)
                WorkspaceButton("Cancel") { cancel() }
                WorkspaceButton(selection.blocked ? "Insert one line" : "Insert reply", role: .primary) { selection.insert(into: pane) }
                    .disabled(quote.message(reply: selection.reply) == nil)
            }
        }
    }

    private func cancel() {
        selection.cancel()
        pane.state.requestFocus()
    }
}

/// Says that a pane's conversation is gone and offers a new one. Every pane on screen shows its own.
struct FreshStartNotice: View {
    @ObservedObject var selection: PaneSelection
    let style: WorkspaceStyle

    var body: some View {
        if let offer = selection.freshStart {
            let shape = RoundedRectangle(cornerRadius: style.controlRadius)
            SelectionActionPlacement(anchor: nil) {
                HStack(spacing: Gap.close) {
                    Text(offer.note).fixedSize(horizontal: false, vertical: true)
                    WorkspaceButton("Start Fresh", role: .primary, action: offer.start)
                        .accessibilityIdentifier("pane.startFresh")
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .contain)
                .padding(.leading, Gap.inside).padding([.vertical, .trailing], Gap.close).background(style.elevated, in: shape)
                .overlay { shape.strokeBorder(style.collaborationFill.opacity(Light.half), lineWidth: LineWeight.rule) }
            }
            .font(style.uiFont(.label, weight: .medium))
            .foregroundStyle(style.ink)
        }
    }
}

/// Place the action beside the end of a drag, flipping above the last rows.
/// Keyboard selections and copy-only feedback use the pane's lower corner.
private struct SelectionActionPlacement: Layout {
    let anchor: CGPoint?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let item = subviews.first else { return }
        let inset = min(10, min(bounds.width, bounds.height) / 4)
        let box = bounds.insetBy(dx: inset, dy: inset)
        let size = item.sizeThatFits(ProposedViewSize(box.size))
        var x = box.maxX - size.width
        var y = box.maxY - size.height
        if let anchor {
            x = min(x, bounds.minX + anchor.x - 12)
            let end = bounds.minY + anchor.y
            y = end + 12 <= y ? end + 12 : min(y, end - 12 - size.height)
        }
        item.place(at: CGPoint(x: max(box.minX, x), y: max(box.minY, y)), proposal: ProposedViewSize(size))
    }
}
