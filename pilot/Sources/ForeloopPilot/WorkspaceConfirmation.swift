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

/// A confirmation's sheet: its title, what will happen, and Cancel beside the action. It takes the layout's dress
/// through `surfaceChrome`, like every other sheet. Escape always cancels; Return presses the filled button.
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

    var body: some View {
        switch style.chrome {
        case .siloRegister: SiloConfirmation(sheet: self)
        case .pilotHUD:
            PilotConfirmationSheet(title: title, message: message, confirmTitle: confirmTitle, cancelTitle: cancelTitle, returnCancels: returnCancels,
                                   field: field, rememberPaste: rememberPaste, style: style, onConfirm: onConfirm, onCancel: onCancel)
        case .severanceHousing: SeveranceConfirmation(sheet: self)
        case .controlPanel: workstation
        }
    }

    private var workstation: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                SurfaceTitle(title, style: style, size: 15, icon: .approval)
                Text(message)
                    .surfaceSubtitle(style)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 18)
            if let field {
                TextField(field.prompt, text: field.text)
                    .workspaceField(style)
                    .onSubmit(onConfirm)
                    .padding(.horizontal, 22).padding(.bottom, 16)
            }
            if let rememberPaste {
                RememberPasteToggle(isOn: rememberPaste, style: style)
                    .padding(.horizontal, 22).padding(.bottom, 16)
            }
            SurfaceRule(style: style)
            HStack(spacing: 10) {
                WorkstationConfirmationKey(title: cancelTitle, isDefault: returnCancels, cancels: true,
                                            style: style, action: onCancel)
                WorkstationConfirmationKey(title: confirmTitle, isDefault: !returnCancels, cancels: false,
                                            style: style, action: onConfirm)
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
            .background {
                // Escape cancels wherever focus is, even while Return belongs to Cancel: a key equivalent, not a key
                // press that needs a first responder. Not seen, not read, not in the Tab order.
                if returnCancels {
                    Button(cancelTitle, action: onCancel)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .focusable(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: 440, alignment: .leading)
        .foregroundStyle(style.ink)
        .background(style.drawingSurface)
        .onExitCommand(perform: onCancel)
    }
}

struct RememberPasteToggle: View {
    @Binding var isOn: Bool
    let style: WorkspaceStyle

    var body: some View {
        Toggle(InterfaceLanguage.text("Remember this paste for 24 hours"), isOn: $isOn)
            .toggleStyle(WorkspaceToggleStyle(style: style))
            .help("Matches the same text in this terminal pane and working directory until it expires or the pane closes.")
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
