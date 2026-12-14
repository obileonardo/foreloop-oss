import ForeloopCore
import SwiftUI

/// Metadata describing a Severance modal's Retro-OS Dossier title bar (`sev-panels-retro-os-dossier`).
struct SeveranceModalChrome {
    var path: String = "FORELOOP // TERMINAL"
    var code: String = "A-02"
    var icon: WorkspaceIcon = .terminal
    var iconStyle: WorkspaceLook.IconStyle = .duotone
    var closeLabel: String = "Close"
    var onClose: (() -> Void)? = nil
}

private struct SeveranceModalExpandedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var severanceModalExpanded: Bool {
        get { self[SeveranceModalExpandedKey.self] }
        set { self[SeveranceModalExpandedKey.self] = newValue }
    }
}

/// Severance's modals and confirmations dressed in the same Retro-OS Dossier chrome as floating windows
/// (`FORELOOP // APPROVALS`, `Settings`, `Looks`), with a brushed steel-teal title bar, miniature square emblem,
/// dossier path, telemetry code and larger interactive square controls (`[]` expand and `x` close/cancel).
struct SeveranceModalFrame: ViewModifier {
    static let titleBarHeight: CGFloat = 40

    var chrome = SeveranceModalChrome()
    @State private var isExpanded = false
    @Environment(\.severanceProgramStrength) private var strength
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let glows = strength > 0
        let clipShape = CRTCurvedBox(bow: -1.1, cornerRadius: 2)
        let innerProgramSize = programSize.map {
            CGSize(
                width: max(260, $0.width - 4),
                height: max(180, $0.height - Self.titleBarHeight - 4)
            )
        }

        content
            .environment(\.severanceModalExpanded, isExpanded)
            .environment(\.severanceProgramSize, innerProgramSize)
            .padding(.top, Self.titleBarHeight)
            .overlay(alignment: .top) {
                titleBar
            }
            .background(SeveranceDossierPalette.body)
            .clipShape(clipShape)
            .overlay {
                ZStack {
                    clipShape
                        .stroke(Color(hex: "#010810").opacity(0.92), lineWidth: 2.6)
                    clipShape
                        .stroke(SeveranceDossierPalette.frameActive, lineWidth: 1.25)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .shadow(color: Color(hex: "#00060D").opacity(0.84), radius: 24, x: 0, y: 12)
            .shadow(color: glows ? SeveranceDossierPalette.halo.opacity(0.28 * strength) : .clear, radius: 10, x: 0, y: 0)
    }

    private var titleBar: some View {
        HStack(spacing: 10) {
            ZStack {
                Rectangle()
                    .fill(SeveranceDossierPalette.controlFill)
                    .frame(width: 22, height: 22)
                    .overlay(Rectangle().strokeBorder(SeveranceDossierPalette.titleBarEdge, lineWidth: 1))
                CapsaGlyph(icon: chrome.icon, style: chrome.iconStyle, size: 14)
                    .foregroundStyle(SeveranceDossierPalette.ink)
            }
            .accessibilityHidden(true)

            Text(chrome.path)
                .font(SeveranceFace.font(13.5))
                .tracking(1.05)
                .foregroundStyle(SeveranceDossierPalette.ink)
                .lineLimit(1)
                .accessibilityHidden(true)

            Spacer(minLength: 10)

            Text(chrome.code)
                .font(SeveranceFace.font(11.5))
                .tracking(0.85)
                .foregroundStyle(SeveranceDossierPalette.secondary.opacity(0.92))
                .lineLimit(1)
                .padding(.trailing, 2)
                .accessibilityHidden(true)

            HStack(spacing: 6) {
                RetroOSWindowButton(
                    symbol: .expand(isExpanded),
                    isFront: true,
                    label: isExpanded ? "Restore dialog size" : "Expand dialog",
                    help: isExpanded ? "Restore default size" : "Expand dialog"
                ) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                }
                if let onClose = chrome.onClose {
                    RetroOSWindowButton(
                        symbol: .close,
                        isFront: true,
                        label: chrome.closeLabel,
                        help: "\(chrome.closeLabel) (Escape)",
                        action: onClose
                    )
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Self.titleBarHeight)
        .background {
            ZStack(alignment: .top) {
                SeveranceDossierPalette.titleBarActive
                Rectangle()
                    .fill(SeveranceDossierPalette.ink.opacity(0.22))
                    .frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(SeveranceDossierPalette.titleBarEdge)
                .frame(height: 1)
        }
    }
}

/// A confirmation on the CRT, framed in Severance's Retro-OS Dossier window chrome with the question in bright
/// capitals, a clear explanation, and the lit bar running into the solid cyan answer keys (the default key lightest).
/// Escape and the top-right close control cancel; Return presses the default key.
struct SeveranceConfirmation: View {
    let sheet: ConfirmationSheet
    @Environment(\.severanceProgramSize) private var programSize
    @Environment(\.severanceModalExpanded) private var expanded

    var body: some View {
        let ink = Color(hex: SeverancePalette.ink)
        let bright = Color(hex: SeverancePalette.focus)
        let availableWidth = programSize?.width ?? 900
        let targetWidth: CGFloat = expanded
            ? min(1020, max(540, availableWidth * 0.88))
            : min(760, max(440, availableWidth * 0.68))

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                CapsaGlyph(icon: sheet.returnCancels ? .approval : .shield, style: sheet.style.look.icons,
                           size: 24, layout: .severance, framed: false)
                    .foregroundStyle(ink)
                Text(sheet.title.uppercased())
                    .font(SeveranceFace.font(20))
                    .tracking(0.9)
                    .foregroundStyle(bright)
                    .accessibilityLabel(sheet.title)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.bottom, 16)
            Text(sheet.message)
                .font(SeveranceFace.font(16))
                .lineSpacing(6)
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            if let field = sheet.field {
                TextField(field.prompt, text: field.text)
                    .workspaceField(sheet.style)
                    .onSubmit(sheet.onConfirm)
                    .padding(.top, 20)
            }
            if let rememberPaste = sheet.rememberPaste {
                RememberPasteToggle(isOn: rememberPaste, style: sheet.style)
                    .padding(.top, 18)
            }
            HStack(spacing: 10) {
                // The show's long lit bar feeding directly into the solid cyan answer keys.
                Rectangle()
                    .fill(Color(hex: SeverancePalette.dialogBar))
                    .frame(height: 20)
                    .frame(minWidth: 56)
                    .accessibilityHidden(true)
                SeveranceDialogKey(title: sheet.confirmTitle, isDefault: !sheet.returnCancels, action: sheet.onConfirm)
                    .keyboardShortcut(sheet.returnCancels ? nil : .defaultAction)
                SeveranceDialogKey(title: sheet.cancelTitle, isDefault: sheet.returnCancels, action: sheet.onCancel)
                    .keyboardShortcut(sheet.returnCancels ? .defaultAction : .cancelAction)
            }
            .padding(.top, 30)
            .background {
                // Escape cancels wherever focus is, even while Return belongs to Cancel. Not seen, not read, not in
                // the Tab order.
                if sheet.returnCancels {
                    Button(sheet.cancelTitle, action: sheet.onCancel)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .focusable(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(EdgeInsets(top: 26, leading: 28, bottom: 26, trailing: 28))
        .frame(width: min(targetWidth, max(320, availableWidth - 8)), alignment: .leading)
        .onExitCommand(perform: sheet.onCancel)
    }
}

/// One of the dialog's answer keys: a filled block with dark capitals, the default one lightest, inverted while pressed.
struct SeveranceDialogKey: View {
    let title: String
    let isDefault: Bool
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Text(title.uppercased())
        }
        .buttonStyle(SeveranceKeyPress(isDefault: isDefault))
        .focused($focused)
        .overlay {
            Rectangle()
                .strokeBorder(focused ? Color(hex: SeverancePalette.focus) : .clear, lineWidth: 1.5)
                .padding(-3)
                .allowsHitTesting(false)
        }
        .accessibilityLabel(title)
    }
}

private struct SeveranceKeyPress: ButtonStyle {
    let isDefault: Bool

    func makeBody(configuration: Configuration) -> some View {
        let fill = Color(hex: isDefault ? SeverancePalette.focus : SeverancePalette.dialogBar)
        let dark = Color(hex: SeverancePalette.dialog)
        configuration.label
            .font(SeveranceFace.font(14.5))
            .tracking(0.75)
            .lineLimit(1)
            .foregroundStyle(configuration.isPressed ? fill : dark)
            .padding(.horizontal, 18)
            .frame(minWidth: 104)
            .frame(height: 32)
            .background(configuration.isPressed ? dark : fill)
            .overlay(Rectangle().strokeBorder(fill, lineWidth: 1.25))
            .contentShape(Rectangle())
    }
}

/// The show's open bin lid (#94, #96, Love `sev-meters-show-bins`): two angled hollow double-line blades
/// rising outward from a box's top corners, capped cleanly at their outer tips. Drawn in a band of its
/// own height above the box, since a view of no height is never drawn.
struct SeveranceLid: View {
    let ink: Color
    let open: Double
    let riser: Double
    let glow: Double

    var body: some View {
        let blades = SeveranceLidFlaps(open: open, riser: riser)
        ZStack {
            if glow > 0 {
                blades.stroke(Color(hex: SeverancePalette.halo).opacity(0.65 * glow), lineWidth: 3.2)
                    .blur(radius: 2.2)
            }
            blades.stroke(ink, style: StrokeStyle(lineWidth: SeveranceLidBlade.stroke, lineCap: .butt,
                                                 lineJoin: .miter, miterLimit: 2))
        }
        .frame(height: SeveranceLidBlade.height)
        .offset(y: -SeveranceLidBlade.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The riser changes the length and reach of both doors. Animate it with the
/// opening angle so the tips and their glow stay together through intake.
private struct SeveranceLidFlaps: Shape {
    var open: Double
    var riser: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(open, riser) }
        set { (open, riser) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard open > 0.02 else { return path }
        let blade = SeveranceLidBlade(open: open, riser: riser)
        for side: CGFloat in [1, -1] {
            let edge = side == 1 ? rect.minX : rect.maxX
            let x = edge + side * SeveranceLidBlade.hingeInset
            let inner = x + side * SeveranceLidBlade.thickness
            // Seat both legs into the bowed top stroke by half a point.
            let y = rect.maxY + 0.5
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + side * blade.dx, y: y - blade.dy))
            path.addLine(to: CGPoint(x: inner + side * blade.dx, y: y - blade.dy))
            path.addLine(to: CGPoint(x: inner, y: y))
        }
        return path
    }
}
