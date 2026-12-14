import AppKit
import GhosttyTerminal
import SwiftUI

@MainActor
final class QuickTerminalPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onHide: (() -> Void)?

    init(terminal: TerminalViewState, style: WorkspaceStyle, model: PilotModel) {
        super.init(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView, .utilityWindow],
                   backing: .buffered, defer: false)
        title = "Quick Terminal"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = NSHostingView(rootView: QuickTerminalRoot(model: model, terminal: terminal, style: style))
    }

    func show() {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
                ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let width = min(920, area.width * 0.82)
        let height = min(340, area.height * 0.48)
        setFrame(NSRect(x: area.midX - width / 2, y: area.maxY - height - 8, width: width, height: height), display: false)
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        orderOut(nil)
        onHide?()
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

/// The Quick Terminal's content, with its paste confirmation drawn over it in the layout's dress (#30, #31).
private struct QuickTerminalRoot: View {
    @ObservedObject var model: PilotModel
    let terminal: TerminalViewState
    let style: WorkspaceStyle

    var body: some View {
        let question = model.confirmation.flatMap { $0.quick ? $0 : nil }
        VStack(spacing: 0) {
            Text("Quick Terminal")
                .font(style.uiFont(size: 12, weight: .semibold))
                .foregroundStyle(style.ink)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(style.shell)
            Rectangle().fill(style.border).frame(height: 1)
            TerminalSurfaceView(context: terminal)
                .overlay(alignment: .bottom) {
                    if let pane = model.quickPane {
                        SelectionReplyBar(selection: pane.selection, pane: pane, name: "Shell", style: style)
                    }
                }
                .opacity(style.onCRT && question != nil ? 0 : 1)
        }
        .behindWorkspaceModal(question != nil)
        .onChange(of: question?.id) { old, new in
            if old != nil, new == nil {
                ModalRegistry.afterClosing(in: terminal.attachedPlatformView?.window) { terminal.requestFocus() }
            }
        }
        .overlay {
            if let question {
                if style.onCRT {
                    let confirmChrome = SeveranceModalChrome(
                        path: "FORELOOP // CONFIRM",
                        code: "A-02",
                        icon: question.returnCancels ? .approval : .shield,
                        iconStyle: style.look.icons,
                        closeLabel: question.cancelTitle,
                        onClose: { model.answerConfirmation(question.id, allow: false) }
                    )
                    WorkspaceModal(style: style, severanceChrome: confirmChrome) {
                        ModelConfirmation(model: model, question: question, style: style)
                    }
                    .modifier(SeveranceProgramSurface(model: model, needsGlass: true))
                    .clipShape(CRTTube())
                    .padding(.top, 33)
                } else {
                    WorkspaceModal(style: style, topInset: 32) {
                        ModelConfirmation(model: model, question: question, style: style)
                    }
                }
            }
        }
    }
}
