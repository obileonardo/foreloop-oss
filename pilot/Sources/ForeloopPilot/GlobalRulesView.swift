import SwiftUI

struct GlobalRulesView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var rules = ""
    @State private var original = ""
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SurfaceTitle("Global Rules", style: style)
                Spacer()
                WorkspaceIconButton(icon: .close, label: "Close Global Rules", style: style, size: 27) {
                    model.workspaceSheet = nil
                }
            }
            .padding(.horizontal, 16).frame(height: 52)
            rule
            VStack(alignment: .leading, spacing: 9) {
                Text(model.terminalSettings.globalRulesOverride == nil ? "Work Method · profile/always.md" : "Foreloop rules")
                    .font(style.uiFont(size: 12, weight: .semibold))
                Text("Included in Foreloop handoffs and generated AGENTS.md files.")
                    .font(style.uiFont(size: 12)).foregroundStyle(style.secondary)
                TextEditor(text: $rules)
                    .font(.system(size: 11.5, design: .monospaced)).scrollContentBackground(.hidden)
                    .padding(6).background(style.terminal, in: .rect(cornerRadius: style.controlRadius))
                    .accessibilityLabel("Global project rules")
            }
            .padding(16)
            rule
            HStack {
                if let message { Text(message).font(style.uiFont(size: 11.5)).foregroundStyle(failed ? style.alert : style.secondary) }
                Spacer()
                Button("Use Work Method Rules") { save(nil) }.disabled(model.terminalSettings.globalRulesOverride == nil)
                Button("Save Rules") { save(rules) }.disabled(rules == original)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .foregroundStyle(style.ink).background(style.sidebar)
        .frame(width: 680, height: 432)
        .task { load() }
        .onExitCommand { model.workspaceSheet = nil }
    }

    private func load() {
        original = model.globalRules
        rules = original
    }

    private func save(_ text: String?) {
        failed = !model.saveGlobalRules(text)
        message = failed ? model.settingsError : "Rules saved."
        if !failed { load() }
    }

    private var rule: some View { SurfaceRule(style: style) }
}
