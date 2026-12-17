import ForeloopCore
import SwiftUI

/// A call in one of the app's own windows, over the terminal and never in its way: it opens in the corner, takes no
/// keys once the two are talking, and closing it during a call leaves a strip along the foot.
struct LocalCallPanel: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var call: LocalCall
    let guest: Bool
    @State private var name = ""
    @State private var code = ""
    @State private var copied = false
    @State private var pairing: PairingPreview?
    @State private var pairingError = false
    private var style: WorkspaceStyle { model.workspaceStyle }
    static let microphoneSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
    private var shown: String? { call.preview ?? call.screen }
    private var kind: FloatingWindowKind { guest ? .joinCall : .call }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: style.gaps.group) {
                if let notice = call.notice {
                    WorkspaceNotice(text: notice, icon: .alert, alert: true) {
                        if call.microphoneRefused {
                            WorkspaceButton("Open Settings", size: .small) { NSWorkspace.shared.open(Self.microphoneSettings) }
                                .accessibilityIdentifier("call.microphone.settings")
                        }
                    }
                }
                switch call.phase {
                case .idle:
                    if let pairing { pairingPanel(pairing) } else { entry }
                case .starting, .joining, .awaitingHost, .inviting, .admission: lobby
                case .connected: conversation
                }
            }
            .padding(style.gaps.group)
            .frame(maxWidth: .infinity, maxHeight: shown == nil ? nil : .infinity, alignment: .topLeading)
            WorkspaceRule(.frame)
            HStack(spacing: Gap.close) { foot }
                .padding(.horizontal, style.gaps.group)
                .frame(height: Height.header)
        }
        .font(style.uiFont(.text))
        .foregroundStyle(style.ink)
        .background(style.terminal)
        // Every step has its own height, so the window fits the step. A shared pane gets room to be read, and from there
        // it can be made any size.
        .fixedSize(horizontal: false, vertical: shown == nil)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if shown == nil { model.windowSizes[kind] = CGSize(width: kind.minimumSize.width, height: height + Height.bar) }
        }
        .onChange(of: shown != nil) { _, shared in
            if shared { model.windowSizes[kind] = CGSize(width: 860, height: 560) }
        }
        .onChange(of: call.phase) { _, phase in
            if phase == .connected { model.freeTerminal() }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Steps

    private func say(_ text: String) -> some View {
        Text(InterfaceLanguage.text(text)).lineSpacing(style.scale.lineSpacing(.text)).foregroundStyle(style.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func field(_ label: String, note: String? = nil, alert: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Gap.tight) {
            FieldLabel(label)
            content()
            if let note {
                Text(InterfaceLanguage.text(note)).font(style.uiFont(.label)).foregroundStyle(alert ? style.alert : style.secondary)
            }
        }
    }

    @ViewBuilder private var entry: some View {
        HStack(alignment: .top, spacing: Gap.inside) {
            say("Two people, audio only. You join muted. The host chooses whether to share one terminal pane.")
            Spacer(minLength: 0)
            WorkspaceTag(text: InterfaceLanguage.text("This Mac only"))
        }
        field("Display name (optional)", note: name.count == Self.longest ? "Names have at most 28 letters." : nil) {
            WorkspaceField("", text: $name, name: "Display name (optional)").onSubmit(begin)
                .onChange(of: name) { _, value in name = String(value.prefix(Self.longest)) }
        }
        if !guest && !BuildVariant.isDaily {
            WorkspaceButton("Preview pairing", role: .quiet) {
                pairing = try? PairingPreview()
                pairingError = pairing == nil
            }
            if pairingError { say("Pairing cancelled") }
        }
        if guest {
            let wrong = !code.isEmpty && CallInvite(code: code) == nil
            field("Session ID", note: wrong ? "Invalid invite" : nil, alert: true) {
                WorkspaceField("", text: $code, name: "Session ID").onSubmit(begin)
                    .onChange(of: code) { _, value in code = String(value.filter { !$0.isWhitespace }.prefix(64)) }
            }
        }
    }

    private func pairingPanel(_ preview: PairingPreview) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { clock in
            VStack(alignment: .leading, spacing: Gap.inside) {
                say("Local simulation only. No connection, microphone or terminal access.")
                switch preview.status(at: clock.date) {
                case .comparing, .guestConfirmed:
                    say("Compare both codes within two minutes.")
                    Text(InterfaceLanguage.format("Host · %@", preview.hostCode)).font(style.monoFont(.text))
                    Text(InterfaceLanguage.format("Guest · %@", preview.guestCode)).font(style.monoFont(.text))
                    if preview.phase == .comparing {
                        WorkspaceButton("Confirm as guest") { pairing?.confirmGuest(preview.guestCode) }
                    } else {
                        WorkspaceButton("Confirm as host") { pairing?.confirmHost() }
                    }
                case .paired: say("Paired in simulation")
                case .expired:
                    say("Pairing expired").onAppear {
                        if pairing?.expires == preview.expires { pairing?.expireIfNeeded(now: clock.date) }
                    }
                case .revoked: say("Pairing cancelled")
                }
            }
        }
    }

    private static let longest = 28

    private func begin() {
        guard pairing == nil else { return }
        if guest {
            guard let invite = CallInvite(code: code) else { return }
            call.start(name, joining: invite)
            code = ""
        } else { call.start(name) }
        name = ""
        copied = false
        InterfaceSounds.shared.play(.runRequest)
    }

    @ViewBuilder private var lobby: some View {
        switch call.phase {
        case .admission:
            people
            say("Check the name with your guest. Admitting them starts audio only.")
        case .inviting:
            if let invite = call.invite {
                field("Session ID") {
                    HStack(alignment: .top, spacing: Gap.close) {
                        Text(verbatim: invite.code).font(style.monoFont(.text)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        WorkspaceIconButton(icon: copied ? .done : .copy, label: copied ? "Copied" : "Copy Session ID", size: .small) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(invite.code, forType: .string)
                            copied = true
                            InterfaceSounds.shared.play(.copyTasks)
                        }
                        .accessibilityIdentifier("call.copy")
                    }
                    .padding(.vertical, Gap.tight).padding(.leading, Gap.close).padding(.trailing, Gap.tight)
                    .background { FieldFace(state: ControlState()) }
                }
                say("Invite one guest within five minutes. Keep this ID private.")
            }
        default:
            WorkspaceProgress(label: InterfaceLanguage.text(call.phase == .awaitingHost ? "Waiting for the host" : "Connecting…"))
                .frame(maxWidth: .infinity).padding(.vertical, style.gaps.section)
        }
    }

    @ViewBuilder private var conversation: some View {
        people
        if let shown {
            VStack(alignment: .leading, spacing: Gap.tight) {
                HStack(spacing: Gap.close) {
                    FieldLabel(call.host ? "Preview" : "Shared pane")
                    Spacer(minLength: 0)
                    if !call.host { WorkspaceTag(text: InterfaceLanguage.text("View only"), icon: .lock) }
                }
                SharedScreenView(frame: shown, style: style)
                    .overlay { style.controlOutline.strokeBorder(style.frameRule, lineWidth: LineWeight.rule).allowsHitTesting(false) }
            }
            if call.host { say("Your guest will see new text in this pane too. Filtering can miss secrets.") }
        } else if call.casting {
            say("Sharing this pane. Switching panes stops the cast.")
        } else {
            say(call.host ? "Use headphones to prevent feedback." : "The host is not sharing a pane.")
        }
    }

    // MARK: The two people

    private var people: some View {
        HStack(spacing: style.grid.gutter) {
            person(call.name, role: call.phase == .connected ? "You" : "Host", live: call.phase == .connected, mic: call.speaking)
            person(call.other, role: call.host ? "Guest" : "Host", live: call.phase == .connected, mic: call.peerMic)
        }
    }

    private func person(_ name: String, role: String, live: Bool, mic: Bool) -> some View {
        HStack(spacing: Gap.close) {
            Text(verbatim: String(name.prefix(1)).uppercased())
                .font(style.uiFont(.title, weight: .semibold))
                .frame(width: PortraitSize.row, height: PortraitSize.row)
                .background { PortraitPlate(style: style) }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name).font(style.uiFont(.text, weight: .semibold)).lineLimit(1).truncationMode(.middle).help(name)
                Text(InterfaceLanguage.text(role)).font(style.uiFont(.label)).foregroundStyle(style.secondary)
            }
            Spacer(minLength: 0)
            if live {
                CapsaGlyph(icon: mic ? .mic : .micOff, size: style.glyphs.control)
                    .foregroundStyle(mic ? style.ink : style.secondary)
                    .help(InterfaceLanguage.text(mic ? "Mic on" : "Muted"))
            }
        }
        .padding(Gap.close)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CardFace(list: true) }
        .overlay { if live, mic { style.controlOutline.strokeBorder(style.selectMark, lineWidth: LineWeight.strong) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + ", " + InterfaceLanguage.text(role))
        .accessibilityValue(live ? InterfaceLanguage.text(mic ? "Mic on" : "Muted") : "")
    }

    // MARK: The foot

    /// What you may do stands at the right, the way out to its left, as in every dialog.
    @ViewBuilder private var foot: some View {
        switch call.phase {
        case .idle:
            if pairing != nil {
                Spacer(minLength: 0)
                WorkspaceButton("End preview") {
                    pairing?.revoke()
                    pairing = nil
                }
            } else {
                if !guest {
                    WorkspaceButton("Join Local Call", role: .quiet) { model.calls.show(model, guest: true) }
                }
                Spacer(minLength: 0)
                WorkspaceButton(guest ? "Request to Join" : "Start Local Call", role: .primary, action: begin)
                    .disabled(guest && CallInvite(code: code) == nil)
            }
        case .admission:
            Spacer(minLength: 0)
            WorkspaceButton("Decline") { call.end(); InterfaceSounds.shared.play(.cancel) }
            WorkspaceButton("Admit Guest", role: .primary) { call.admit(); InterfaceSounds.shared.play(.accept) }
        case .starting, .inviting, .joining, .awaitingHost:
            if call.phase == .inviting {
                WorkspaceButton("Open Guest Window", role: .quiet) { model.calls.show(model, guest: true) }
            }
            Spacer(minLength: 0)
            WorkspaceButton("Cancel") { call.end(); InterfaceSounds.shared.play(.cancel) }
        case .connected:
            if call.preview != nil {
                Spacer(minLength: 0)
                WorkspaceButton("Cancel") { call.stopCast(); InterfaceSounds.shared.play(.cancel) }
                WorkspaceButton("Start Sharing", role: .primary) { call.share(model); InterfaceSounds.shared.play(.confirm) }
            } else {
                CallMicrophone(call: call)
                if call.host {
                    WorkspaceButton(call.casting ? "Stop Sharing" : "Preview active pane", icon: .terminal) {
                        if call.casting { call.stopCast(); InterfaceSounds.shared.play(.fold) }
                        else { call.prepareCast(model); InterfaceSounds.shared.play(.overview) }
                    }
                }
                Spacer(minLength: 0)
                WorkspaceButton(call.host ? "End call" : "Leave") { call.end(); InterfaceSounds.shared.play(.callEnd) }
            }
        }
    }
}

/// On, an open microphone; off, the same one struck through. The sign is what is true now, the word what a press does.
private struct CallMicrophone: View {
    @ObservedObject var call: LocalCall
    var size: ControlSize = .regular

    var body: some View {
        WorkspaceIconButton(icon: call.speaking ? .mic : .micOff, label: call.speaking ? "Mute" : "Unmute",
                            role: .secondary, size: size, selected: call.speaking) {
            InterfaceSounds.shared.play(call.speaking ? .fold : .enabled)
            if call.speaking { call.mute() } else { Task { await call.unmute() } }
        }
        .disabled(call.requesting)
        .accessibilityIdentifier("call.microphone")
    }
}

/// A call whose window is closed, and any pane being shared: a line of its own at the foot, so it never covers a Space.
struct CallStrip: View {
    @ObservedObject var model: PilotModel
    @ObservedObject var call: LocalCall
    let guest: Bool
    private var kind: FloatingWindowKind { guest ? .joinCall : .call }

    var body: some View {
        let style = model.workspaceStyle
        let away = !model.openWindows.contains(kind) || model.page != nil
        if call.phase == .connected, away || call.casting {
            VStack(spacing: 0) {
                WorkspaceRule(.frame)
                HStack(spacing: Gap.close) {
                    CapsaGlyph(icon: call.casting ? .terminal : .localCall, size: style.glyphs.control).foregroundStyle(style.secondary)
                    Text(call.casting ? InterfaceLanguage.format("Sharing with %@", call.other) : InterfaceLanguage.format("On a call with %@", call.other))
                        .font(style.uiFont(.text, weight: .medium)).lineLimit(1)
                    Spacer(minLength: Gap.close)
                    CallMicrophone(call: call, size: .small)
                    if call.casting {
                        WorkspaceButton("Stop Sharing", size: .small) { call.stopCast(); InterfaceSounds.shared.play(.fold) }
                    }
                    if away {
                        WorkspaceButton("Open", size: .small) { model.calls.show(model, guest: guest) }
                        WorkspaceButton(call.host ? "End call" : "Leave", size: .small) { call.end(); InterfaceSounds.shared.play(.callEnd) }
                    }
                }
                .padding(.horizontal, style.gaps.group)
                .frame(height: Height.bar)
            }
            .foregroundStyle(style.ink).background(style.sidebar)
            .environment(\.workspaceStyle, style)
            .environment(\.workspaceLayout, style.layout)
            .environment(\.workspaceIconStyle, style.look.icons)
            .accessibilityElement(children: .contain)
        }
    }
}

/// The two ends of a call on this Mac. Their windows are the app's own.
@MainActor
final class LocalCalls {
    let host = LocalCall()
    let guest = LocalCall()

    func show(_ model: PilotModel, guest joining: Bool = false) {
        guard !BuildVariant.isDaily else { return }
        model.openFloatingWindow(joining ? .joinCall : .call)
    }

    /// The window belongs to two people who are talking.
    func isLive(_ kind: FloatingWindowKind) -> Bool {
        kind.staysBeside && (kind == .joinCall ? guest : host).phase == .connected
    }

    /// Closing the window of a call that is not yet running gives it up. A running one goes on, in the strip.
    func windowClosed(_ kind: FloatingWindowKind) {
        let call = kind == .joinCall ? guest : host
        if call.phase == .connected || call.phase == .idle { return }
        call.end()
        InterfaceSounds.shared.play(.callEnd)
    }
}
