import ForeloopCore
import SwiftUI

struct PlatformAccountsView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var results: [PlatformAccount] = []
    @State private var refreshing = false
    @State private var checkedAt: Date?
    @Environment(\.severanceProgramSize) private var programSize

    var body: some View {
        VStack(spacing: 0) {
            if !style.onCRT {
                HStack {
                    SurfaceTitle("Platform Accounts", style: style)
                    Spacer()
                    if refreshing { ProgressView().controlSize(.small).accessibilityLabel("Checking installed CLIs") }
                    WorkspaceIconButton(icon: .refresh, label: "Refresh Platform Accounts", style: style, size: 27) {
                        Task { await refresh(redetect: true) }
                    }
                    .disabled(refreshing)
                    WorkspaceIconButton(icon: .close, label: "Close Platform Accounts", style: style, size: 27, action: close)
                }
                .padding(.horizontal, 22).frame(height: 54)
                rule
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, account in
                        row(account)
                        if index < results.count - 1 {
                            rule.padding(.horizontal, 22)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            if style.onCRT {
                SeveranceDossierFooter(status: checkedAt.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? "Checking local installations…") {
                    HStack(spacing: 10) {
                        SeveranceDossierActionButton(title: "Refresh", icon: .refresh, iconStyle: style.look.icons) {
                            Task { await refresh(redetect: true) }
                        }
                        .disabled(refreshing)
                    }
                }
            } else {
                rule
                Text(checkedAt.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? "Checking local installations…")
                    .font(style.uiFont(size: 11.5).monospacedDigit()).foregroundStyle(style.secondary)
                    .padding(.horizontal, 22).frame(maxWidth: .infinity, alignment: .leading).frame(height: 46)
            }
        }
        .foregroundStyle(style.ink)
        .background(style.onCRT ? SeveranceDossierPalette.body : style.sidebar)
        .frame(
            width: min(700, max(460, programSize?.width ?? 700)),
            height: min(500, max(260, programSize?.height ?? 500))
        )
        .task { await refresh() }
        .onExitCommand(perform: close)
    }

    private func row(_ account: PlatformAccount) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(account.definition.name).font(style.uiFont(size: 13.5, weight: .semibold))
                if let information = account.version ?? account.binary {
                    Text(information).font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle)
                }
                if account.id != "shell", account.status != .missing, account.status != .signedOut {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        readings(for: account.id, at: context.date)
                    }
                }
            }
            Spacer(minLength: 6)
            Text(InterfaceLanguage.text(account.status.label))
                .font(style.uiFont(size: 12, weight: .medium))
                .foregroundStyle(account.status == .signedIn ? style.ok : style.secondary)
                .frame(width: 128, alignment: .leading)
            if account.binary != nil {
                let signIn = account.status == .signedOut && account.loginArguments != nil
                Button(InterfaceLanguage.text(signIn ? "Sign In…" : "Open Space")) { model.openPlatformAccount(account, signIn: signIn) }
                    .frame(width: 124, alignment: .trailing)
            } else if CLIInstallPlan.available(for: account.definition) != nil {
                Button(InterfaceLanguage.text("Install…")) { model.requestInstall(spaceID: account.id) }
                    .frame(width: 124, alignment: .trailing)
            } else if let guide = CLIInstallPlan.guide(for: account.id) {
                Button(InterfaceLanguage.text("Install Guide")) { model.openTerminalLink(.browser(guide)) }
                    .frame(width: 124, alignment: .trailing)
            } else {
                Text("Unavailable").font(style.uiFont(size: 11.5)).foregroundStyle(style.secondary)
                    .help(account.definition.installHint)
                    .frame(width: 124, alignment: .trailing)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
    }

    @ViewBuilder private func readings(for platform: String, at date: Date) -> some View {
        if let usage = model.usage(for: platform, at: date) {
            let stale = usage.isStale(at: date)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(usage.windows.enumerated()), id: \.offset) { _, window in
                    let label = InterfaceLanguage.text(UsageWindowName.full(minutes: window.windowMinutes))
                    let value = (window.quotaPercent / 100).formatted(.percent.precision(.fractionLength(0...1)))
                    HStack(spacing: 8) {
                        Text(label).frame(minWidth: 48, alignment: .leading)
                        HStack(spacing: 3) {
                            ForEach(0..<10, id: \.self) { dot in
                                Circle().fill(window.quotaPercent >= Double(dot + 1) * 10 ? style.ink : style.border)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .accessibilityHidden(true)
                        Text(InterfaceLanguage.format("%@ used", value))
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(InterfaceLanguage.format(stale ? "Stale · %@" : "Sampled %@",
                                              usage.sampledAt.formatted(date: .abbreviated, time: .shortened)))
                    .foregroundStyle(style.secondary)
            }
            .font(style.uiFont(size: 11.5).monospacedDigit())
            .foregroundStyle(stale ? style.secondary : style.ink)
        } else {
            Text(InterfaceLanguage.text("No reported limits")).font(style.uiFont(size: 11.5))
                .foregroundStyle(style.secondary)
        }
    }

    private func refresh(redetect: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        if redetect { model.redetectCLIs() }
        let definitions = model.spaces.filter { !$0.id.hasPrefix("custom-") }.map { ($0.definition, $0.resolution.binaryPath) }
        let scan = await Task.detached {
            definitions.map { PlatformAccount.read(definition: $0.0, binary: $0.1) }
        }.value
        if !Task.isCancelled {
            model.observeSignIns(scan)
            results = scan
            checkedAt = .now
        }
    }

    private func close() { model.workspaceSheet = nil }
    private var rule: some View { SurfaceRule(style: style) }
}
