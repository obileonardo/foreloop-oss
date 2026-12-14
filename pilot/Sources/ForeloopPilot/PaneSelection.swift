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
        var explainShift = false
    }
    @Published private(set) var receipt: Receipt?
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
        guard quote == nil else { return }
        dismissReceipt()
        receipt = Receipt(copied: false, candidate: nil, oversized: false, anchor: nil, explainShift: true)
        expire(after: 5)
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
                .padding(12).frame(maxWidth: 620)
                .background(style.elevated, in: shape)
                .overlay { shape.strokeBorder(style.rim, lineWidth: 1) }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let receipt = selection.receipt {
                SelectionActionPlacement(anchor: receipt.candidate == nil ? nil : receipt.anchor) {
                    receiptBar(receipt)
                }
            }
        }
        .buttonStyle(.plain)
        .font(style.uiFont(size: 12, weight: .medium))
        .foregroundStyle(style.ink)
    }

    private func receiptBar(_ receipt: PaneSelection.Receipt) -> some View {
        HStack(spacing: 5) {
            if let candidate = receipt.candidate {
                Button { selection.begin(candidate.text) } label: {
                    Text(InterfaceLanguage.text("Quote Reply"))
                        .font(style.uiFont(size: 12, weight: .semibold))
                        .foregroundStyle(style.collaborationInk)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(style.collaborationFill, in: shape)
                }
                .accessibilityLabel(InterfaceLanguage.text("Quote Reply"))
                .help(InterfaceLanguage.text("Quote Reply") + " (⇧⌘R)")
                .layoutPriority(1)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(verbatim: "⇧⌘R").font(style.monoFont(size: 11)).accessibilityHidden(true)
                        if receipt.copied { Text(InterfaceLanguage.text("Copied")) }
                    }
                    if receipt.copied { Text(InterfaceLanguage.text("Copied")) }
                    Color.clear.frame(width: 0, height: 0)
                }
                .foregroundStyle(style.secondary)
                Button { selection.dismissReceipt() } label: {
                    CapsaGlyph(icon: .close, style: style.look.icons, size: 13)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .accessibilityLabel(InterfaceLanguage.text("Close"))
            } else if receipt.explainShift {
                Text(InterfaceLanguage.text("Hold Shift while dragging to select text in an app that uses the mouse."))
            } else {
                if receipt.copied { Text(InterfaceLanguage.text("Copied")).padding(.horizontal, 5) }
                if receipt.oversized { Text(InterfaceLanguage.text("Select up to 32 KB to quote.")) }
            }
        }
        .accessibilityElement(children: .contain)
        .padding(5).background(style.elevated, in: shape)
        .overlay { shape.strokeBorder(style.collaborationFill.opacity(0.55), lineWidth: 1) }
    }

    private func editor(_ quote: TerminalQuote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(InterfaceLanguage.format("Reply to %@", name)).font(style.uiFont(size: 13, weight: .semibold))
                Spacer()
                Button(InterfaceLanguage.text("Cancel")) { cancel() }.foregroundStyle(style.secondary)
            }
            ScrollView {
                Text(verbatim: quote.text)
                    .font(style.monoFont(size: 12))
                    .foregroundStyle(style.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
            }
            .frame(height: quote.text.count < 55 && !quote.text.contains("\n") ? 20 : 54)
            .overlay(alignment: .leading) { Rectangle().fill(style.accent).frame(width: 3) }
            TextField(InterfaceLanguage.text("Write a reply"), text: $selection.reply, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4)
                .font(style.uiFont(size: 14)).focused($editing)
                .padding(9).background(style.shell, in: shape)
                .onExitCommand { cancel() }
                .onAppear { editing = true }
            HStack {
                Text(selection.blocked ? InterfaceLanguage.text("This session would submit new lines. Replace them with ↵ to keep editing.") :
                        selection.unavailable ? InterfaceLanguage.text("This session is unavailable.") : InterfaceLanguage.format("Review in %@ before sending.", name))
                    .font(style.uiFont(size: 11)).foregroundStyle(style.secondary)
                Spacer()
                let ready = quote.message(reply: selection.reply) != nil
                Button { selection.insert(into: pane) } label: {
                    Text(selection.blocked ? InterfaceLanguage.text("Insert one line") : InterfaceLanguage.text("Insert reply")).padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(style.accentInk).background(style.accent, in: shape)
                }
                .accessibilityLabel(selection.blocked ? InterfaceLanguage.text("Insert one line") : InterfaceLanguage.text("Insert reply"))
                .disabled(!ready).opacity(ready ? 1 : 0.55)
            }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: style.controlRadius) }

    private func cancel() {
        selection.cancel()
        pane.state.requestFocus()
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
