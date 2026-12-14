import ForeloopCore
import SwiftUI

struct LocalCallPanel: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var call: LocalCall
    let guest: Bool
    @State private var name = ""
    @State private var code = ""
    private var style: WorkspaceStyle { model.workspaceStyle }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                SurfaceTitle(InterfaceLanguage.text(guest ? "Join Local Call" : "Local Call"), style: style, icon: .activity)
                Spacer(minLength: 12)
                instrumentLabel(InterfaceLanguage.text("This Mac only"), style: style)
            }
            Rectangle().fill(style.border).frame(height: 1)
            if let notice = call.notice {
                Text(notice).foregroundStyle(style.alert).fixedSize(horizontal: false, vertical: true)
            }
            switch call.phase {
            case .idle:
                entry
            case .starting, .joining, .awaitingHost, .inviting, .admission:
                lobby
            case .connected:
                conversation
            }
        }
        .padding(20)
        .frame(width: 580)
        .foregroundStyle(style.ink).background(style.sidebar).surfaceChrome(style)
        .preferredColorScheme(style.isDark ? .dark : .light)
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: 15) {
            endpoints
            Text(InterfaceLanguage.text("Two people, audio only. You join muted. The host chooses whether to share one terminal pane."))
                .fixedSize(horizontal: false, vertical: true)
            TextField(InterfaceLanguage.text("Display name (optional)"), text: $name)
                .workspaceField(style)
                .onChange(of: name) { _, value in name = String(value.prefix(28)) }
            if guest {
                TextField(InterfaceLanguage.text("Session ID"), text: $code)
                    .workspaceField(style)
                    .onChange(of: code) { _, value in code = String(value.prefix(64)) }
                if !code.isEmpty, CallInvite(code: code) == nil {
                    Text(InterfaceLanguage.text("Invalid invite")).foregroundStyle(style.alert)
                }
            }
            HStack {
                if !guest {
                    Button(InterfaceLanguage.text("Join Local Call")) { model.calls.show(model, guest: true) }
                        .quietButton(style)
                }
                Spacer()
                Button(InterfaceLanguage.text(guest ? "Request to join" : "Start local call")) {
                    if guest {
                        guard let invite = CallInvite(code: code) else { return }
                        call.start(name, joining: invite)
                        code = ""
                    } else { call.start(name) }
                    name = ""
                }
                .disabled(guest && CallInvite(code: code) == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var lobby: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                participant(call.name, role: call.host ? "Host" : "Guest", mic: false)
                if call.phase == .admission {
                    participant(call.other, role: "Guest", mic: false)
                }
            }
            if call.phase == .admission {
                Text(InterfaceLanguage.text("Check the name with your guest. Admitting them starts audio only."))
                    .fixedSize(horizontal: false, vertical: true)
            } else if call.phase == .inviting, let invite = call.invite {
                instrumentLabel(InterfaceLanguage.text("Session ID"), style: style)
                Text(verbatim: invite.code).font(style.monoFont(size: 13)).textSelection(.enabled)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(style.terminal)
                Text(InterfaceLanguage.text("Invite one guest within five minutes. Keep this ID private."))
                    .foregroundStyle(style.secondary)
            } else {
                Text(InterfaceLanguage.text(call.phase == .awaitingHost ? "Waiting for the host" : "Connecting…"))
            }
            HStack {
                Button(InterfaceLanguage.text(call.phase == .admission ? "Decline" : "Cancel")) { call.end() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if call.phase == .inviting {
                    Button(InterfaceLanguage.text("Open guest window")) { model.calls.show(model, guest: true) }
                } else if call.phase == .admission {
                    control(.done, "Admit guest") { call.admit() }
                }
            }
        }
    }

    // Static wiring diagram. No microphone access or simulated level data on the start screen.
    private var endpoints: some View {
        HStack(spacing: 12) {
            endpoint(.terminal, "Host")
            Canvas { context, size in
                let y = size.height / 2
                for i in 0...28 {
                    let x = size.width * Double(i) / 28
                    let h: CGFloat = i.isMultiple(of: 7) ? 6 : 2
                    context.fill(Path(CGRect(x: x, y: y - h / 2, width: 1, height: h)),
                                 with: .color(style.collaborationInk.opacity(0.7)))
                }
            }
            .overlay {
                CapsaGlyph(icon: .activity, style: style.look.icons, size: 30)
                    .padding(8).background(style.collaborationFill)
            }
            .frame(height: 52)
            endpoint(.terminal, "Guest")
        }
        .foregroundStyle(style.collaborationInk)
        .padding(.horizontal, 26)
        .padding(.vertical, 15)
        .background(style.collaborationFill)
        .accessibilityHidden(true)
    }

    private func endpoint(_ icon: WorkspaceIcon, _ name: String) -> some View {
        VStack(spacing: 4) {
            CapsaGlyph(icon: icon, style: style.look.icons, size: 24)
            Text(InterfaceLanguage.text(name).uppercased())
                .font(style.monoFont(size: 11, weight: .medium))
        }
        .fixedSize()
    }

    private func participant(_ name: String, role: String, mic: Bool) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: String(name.prefix(1)).uppercased())
                .font(style.uiFont(size: 20, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 40, height: 40)
                .foregroundStyle(style.collaborationInk)
                .background(style.collaborationFill)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: name).font(style.uiFont(size: 15, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(name)
                HStack(spacing: 7) {
                    Text(InterfaceLanguage.text(role).uppercased())
                    Rectangle().fill(mic ? style.collaborationFill : style.secondary).frame(width: 5, height: 5)
                    Text(InterfaceLanguage.text(mic ? "Mic on" : "Muted"))
                }
                .font(style.monoFont(size: 11))
                .foregroundStyle(mic ? style.collaborationFill : style.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(style.terminal)
        .overlay { Rectangle().strokeBorder(mic ? style.collaborationFill : style.border, lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }

    private func control(_ icon: WorkspaceIcon, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                CapsaGlyph(icon: icon, style: style.look.icons, size: 14).accessibilityHidden(true)
                Text(InterfaceLanguage.text(title))
            }
        }
        .accessibilityLabel(InterfaceLanguage.text(title))
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                participant(call.name, role: "You", mic: call.speaking)
                participant(call.other, role: call.host ? "Guest" : "Host", mic: call.peerMic)
            }
            Text(InterfaceLanguage.text("Use headphones to prevent feedback."))
                .foregroundStyle(style.secondary)
            if let text = call.preview ?? call.screen {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        CapsaGlyph(icon: call.host ? .terminal : .lock, style: style.look.icons, size: 15)
                            .accessibilityHidden(true)
                        Text(InterfaceLanguage.text(call.host ? "Preview" : "View only").uppercased())
                            .font(style.monoFont(size: 11.5, weight: .semibold))
                        Spacer()
                        if !call.host {
                            Text(verbatim: call.other).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 12).frame(height: 32)
                    .foregroundStyle(style.collaborationInk).background(style.collaborationFill)
                    ScrollView([.horizontal, .vertical]) {
                        Text(verbatim: text).font(style.monoFont(size: 12)).fixedSize()
                            .padding(12).textSelection(.disabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 172)
                    .background(style.terminal)
                }
                .overlay { Rectangle().strokeBorder(style.collaborationFill.opacity(0.6), lineWidth: 1) }
                if call.host {
                    Text(InterfaceLanguage.text("Your guest will see new text in this pane too. Filtering can miss secrets."))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(InterfaceLanguage.text("Cancel")) { call.stopCast() }
                        Spacer()
                        control(.terminal, "Start sharing") { call.share(model) }
                    }
                }
            } else if call.casting {
                Text(InterfaceLanguage.text("Sharing this pane. Switching panes stops the cast."))
                    .font(style.uiFont(size: 13, weight: .semibold))
            } else if !call.host {
                Text(InterfaceLanguage.text("The host is not sharing a pane.")).foregroundStyle(style.secondary)
            }
            Rectangle().fill(style.border).frame(height: 1)
            HStack(spacing: 12) {
                control(.activity, call.speaking ? "Mute" : "Unmute") {
                    if call.speaking { call.mute() } else { Task { await call.unmute() } }
                }
                .disabled(call.requesting)
                if call.host && call.preview == nil {
                    control(.terminal, call.casting ? "Stop sharing" : "Preview active pane") {
                        if call.casting { call.stopCast() } else { call.prepareCast(model) }
                    }
                }
                Spacer()
                control(.close, call.host ? "End call" : "Leave") { call.end() }
            }
        }
    }
}

struct CallSharingStrip: View {
    @ObservedObject var call: LocalCall
    let style: WorkspaceStyle

    var body: some View {
        if call.casting {
            HStack {
                CapsaGlyph(icon: .terminal, style: style.look.icons, size: 14)
                Text(InterfaceLanguage.format("Sharing with %@", call.other))
                    .lineLimit(1)
                Spacer()
                Button(InterfaceLanguage.text("Stop sharing")) { call.stopCast() }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .foregroundStyle(style.ink).background(style.sidebar).surfaceChrome(style)
        }
    }
}

@MainActor
final class LocalCallWindows: NSObject, NSWindowDelegate {
    let host = LocalCall()
    let guest = LocalCall()
    private(set) var hostWindow: NSWindow?
    private(set) var guestWindow: NSWindow?

    func show(_ model: PilotModel, guest joining: Bool = false) {
        guard !BuildVariant.isDaily else { return }
        if let existing = joining ? guestWindow : hostWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        InterfaceSounds.shared.play(joining ? .guest : .call)
        let view = LocalCallPanel(model: model, call: joining ? guest : host, guest: joining)
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        let window = NSWindow(contentViewController: controller)
        window.title = InterfaceLanguage.text(joining ? "Join Local Call" : "Local Call")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.center()
        if joining {
            guestWindow = window
            if let origin = hostWindow?.frame.origin {
                window.setFrameOrigin(NSPoint(x: origin.x + 44, y: origin.y - 50))
            }
        } else { hostWindow = window }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === hostWindow || window === guestWindow { InterfaceSounds.shared.play(.callEnd) }
        if window === hostWindow { host.end(); hostWindow = nil }
        if window === guestWindow { guest.end(); guestWindow = nil }
    }
}
