import ForeloopCore
import SwiftUI

/// A question Foreloop asks before an action, drawn in the layout's dress instead of a system alert (#30).
struct WorkspaceConfirmation: Identifiable {
    var id = UUID()
    let title: String
    let message: String
    let confirmTitle: String
    var cancelTitle = "Cancel"
    /// Return answers Cancel, as the system alerts these replace did, so a stray Return never confirms.
    var returnCancels = true
    /// Shown over the Quick Terminal instead of the main window.
    var quick = false
    var canRememberPaste = false
    let confirm: () -> Void
    var cancel: () -> Void = {}
}

/// A question with two answers, in every layout: what will happen, then Cancel on the left and the action on the
/// right. Escape always cancels. Return presses the action, or Cancel when the action can't be undone.
struct ConfirmationSheet: View {
    let title: String
    let message: String
    let confirmTitle: String
    var cancelTitle = "Cancel"
    var returnCancels = true
    var field: (prompt: String, text: Binding<String>)? = nil
    var rememberPaste: Binding<Bool>? = nil
    let style: WorkspaceStyle
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.modalAvailableSize) private var modalSize

    private var availableSize: CGSize? { programSize ?? modalSize }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: style.gaps.group) {
            Text(verbatim: message)
                .font(style.uiFont(.text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let field {
                WorkspaceField(field.prompt, text: field.text).onSubmit(onConfirm)
            }
            if let rememberPaste { RememberPasteToggle(isOn: rememberPaste) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, style.gaps.section).padding(.vertical, style.gaps.group)
    }

    private func dialogStack(scrolling: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if scrolling {
                WorkspaceScroll { bodyContent }
                WorkspaceRule(.quiet)
            } else {
                bodyContent.fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Gap.close) {
                if style.onCRT {
                    // The show's lit bar runs into the answers (`sev-sheets-show-confirm-list`).
                    Rectangle().fill(style.primaryFill).frame(height: Height.mark).frame(maxWidth: .infinity)
                        .padding(.trailing, Gap.tight).accessibilityHidden(true)
                } else {
                    Spacer(minLength: 0)
                }
                WorkspaceButton(cancelTitle, size: .large, action: onCancel)
                    .keyboardShortcut(returnCancels ? .defaultAction : .cancelAction)
                WorkspaceButton(confirmTitle, role: returnCancels ? .destructive : .primary, size: .large, action: onConfirm)
                    .keyboardShortcut(returnCancels ? nil : .defaultAction)
            }
            .padding(.horizontal, style.gaps.section).padding(.top, Gap.tight).padding(.bottom, style.gaps.section)
        }
    }

    var body: some View {
        Group {
            if let maxHeight = availableSize?.height {
                MaxHeightLayout(maxHeight: maxHeight) {
                    ViewThatFits(in: .vertical) {
                        dialogStack(scrolling: false)
                        dialogStack(scrolling: true)
                    }
                }
            } else {
                dialogStack(scrolling: false)
            }
        }
        .frame(width: min(style.onCRT ? 560 : 480, max(320, (availableSize?.width ?? 900) - Gap.inside)))
        .foregroundStyle(style.ink)
        .environment(\.workspaceStyle, style)
        .background {
            // Escape cancels wherever focus is, even while Return belongs to Cancel: a key equivalent, not a key
            // press that needs a first responder. Not seen, not read, not in the Tab order.
            if returnCancels {
                Button(cancelTitle, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain).opacity(0).frame(width: 0, height: 0)
                    .focusable(false).accessibilityHidden(true)
            }
        }
        .onExitCommand(perform: onCancel)
    }

    private var icon: WorkspaceIcon { field != nil ? .pencil : returnCancels ? .approval : .shield }

    /// Each layout asks in its own way: a named band over the drawing's hatch, the register's band, the tube's dossier,
    /// and the cockpit's warning plate.
    @ViewBuilder private var head: some View {
        switch style.chrome {
        case .severanceHousing:
            PageTitle(title, icon: icon).padding(.horizontal, style.gaps.section).padding(.top, style.gaps.section)
        case .pilotHUD where returnCancels:
            PilotWarning(title: InterfaceLanguage.text(title), style: style)
        default:
            VStack(spacing: 0) {
                WindowBar(title: InterfaceLanguage.text(title), icon: icon) { EmptyView() }
                if returnCancels, style.chrome == .controlPanel { SectionHatch(color: style.alert).frame(height: Gap.tight) }
            }
        }
    }
}

/// The hatch a drawing lays over what is about to be cut.
struct SectionHatch: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: -size.height, to: size.width, by: 6) {
                lines.addLines([CGPoint(x: x, y: size.height), CGPoint(x: x + size.height, y: 0)])
            }
            context.stroke(lines, with: .color(color), lineWidth: LineWeight.frame)
        }
        .accessibilityHidden(true)
    }
}

struct RememberPasteToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(InterfaceLanguage.text("Remember this paste for 24 hours"), isOn: $isOn)
            .help(InterfaceLanguage.text("Matches the same text in this terminal pane and working directory until it expires or the pane closes."))
    }
}

/// The model's open question as a confirmation sheet, answered through the model.
struct ModelConfirmation: View {
    @ObservedObject var model: PilotModel
    let question: WorkspaceConfirmation
    let style: WorkspaceStyle
    @State private var rememberedID: UUID?

    var body: some View {
        let rememberPaste: Binding<Bool>? = question.canRememberPaste ? Binding(
            get: { rememberedID == question.id },
            set: { rememberedID = $0 ? question.id : nil }
        ) : nil
        ConfirmationSheet(title: InterfaceLanguage.text(question.title), message: InterfaceLanguage.text(question.message),
                          confirmTitle: InterfaceLanguage.text(question.confirmTitle), cancelTitle: InterfaceLanguage.text(question.cancelTitle),
                          returnCancels: question.returnCancels, rememberPaste: rememberPaste, style: style,
                          onConfirm: { model.answerConfirmation(question.id, allow: true, rememberPaste: rememberedID == question.id) },
                          onCancel: { model.answerConfirmation(question.id, allow: false) })
            .surfaceChrome(style)
    }
}
