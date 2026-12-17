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
            DialogHeader("Platform Accounts", icon: .plug, detail: checkedAt.map { InterfaceLanguage.format("Checked %@", $0.formatted(date: .omitted, time: .shortened)) },
                         onClose: close) {
                WorkspaceIconButton(icon: .refresh, label: "Refresh Platform Accounts") { Task { await refresh(redetect: true) } }
                    .disabled(refreshing)
            }
            if results.isEmpty {
                WorkspaceProgress(label: InterfaceLanguage.text("Checking installed CLIs")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WorkspaceScroll {
                    VStack(spacing: 0) { ForEach(results) { row($0) } }.padding(.top, -LineWeight.rule).clipped()
                }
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
        HStack(spacing: Gap.inside) {
            AgentMarkTile(spaceID: account.id, style: style, size: PortraitSize.row)
            VStack(alignment: .leading, spacing: Gap.hair) {
                let plan = account.status == .signedIn ? account.plan ?? model.usage(for: account.id)?.plan : nil
                Text(verbatim: account.definition.name + (plan.map { " · " + $0.rawValue } ?? ""))
                    .font(style.uiFont(.text, weight: .semibold))
                if let information = account.version ?? account.binary {
                    Text(verbatim: information).font(style.monoFont(.label))
                        .foregroundStyle(style.secondary).lineLimit(1).truncationMode(.middle)
                }
                if account.id != "shell", account.status != .missing, account.status != .signedOut {
                    TimelineView(.periodic(from: .now, by: 30)) { context in readings(for: account.id, at: context.date) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WorkspaceTag(text: InterfaceLanguage.text(account.status.label), icon: account.status == .signedIn ? .done : nil, lit: account.status == .signedIn)
            Group {
                if account.binary != nil {
                    let signIn = account.status == .signedOut && account.loginArguments != nil
                    WorkspaceButton(signIn ? "Sign In…" : "Open Space", role: signIn ? .primary : .secondary, fills: true) { model.openPlatformAccount(account, signIn: signIn) }
                } else if CLIInstallPlan.available(for: account.definition) != nil {
                    WorkspaceButton("Install…", icon: .download, fills: true) { model.requestInstall(spaceID: account.id) }
                } else if let guide = CLIInstallPlan.guide(for: account.id) {
                    WorkspaceButton("Install Guide", icon: .externalLink, fills: true) { model.openTerminalLink(.browser(guide)) }
                } else {
                    Text(InterfaceLanguage.text("Unavailable")).foregroundStyle(style.secondary).help(account.definition.installHint)
                }
            }
            .controls(about: account.definition.name)
            .frame(width: 136)
        }
        .settingRow()
    }

    @ViewBuilder private func readings(for platform: String, at date: Date) -> some View {
        if let usage = model.usage(for: platform, at: date) {
            let stale = usage.isStale(at: date)
            VStack(alignment: .leading, spacing: Gap.tight) {
                ForEach(Array(usage.windows.enumerated()), id: \.offset) { _, window in
                    let label = InterfaceLanguage.text(UsageWindowName.full(minutes: window.windowMinutes))
                    let value = (window.quotaPercent / 100).formatted(.percent.precision(.fractionLength(0...1)))
                    HStack(spacing: Gap.close) {
                        Text(label).frame(minWidth: 48, alignment: .leading)
                        Text(InterfaceLanguage.format("%@ used", value))
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(InterfaceLanguage.format(stale ? "Stale · %@" : "Sampled %@",
                                              usage.sampledAt.formatted(date: .abbreviated, time: .shortened)))
                    .foregroundStyle(style.secondary)
            }
            .font(style.uiFont(.label).monospacedDigit())
            .foregroundStyle(stale ? style.secondary : style.ink)
        } else {
            Text(InterfaceLanguage.text("No reported limits")).font(style.uiFont(.label))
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

    private func close() { model.closeSheet() }
}
