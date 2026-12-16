import ForeloopCore
import SwiftUI

struct GlobalRulesView: View {
    @ObservedObject var model: PilotModel
    let style: WorkspaceStyle
    @State private var rules = ""
    @State private var original = ""
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        SheetFrame("Global Rules", icon: .shield, width: \.sheet, height: SheetHeight.medium, onClose: { model.closeSheet() }) {
            VStack(alignment: .leading, spacing: Gap.close) {
                SectionTitle(model.terminalSettings.globalRulesOverride == nil ? "Work Method" : "Foreloop rules")
                SheetNote("Included in Foreloop handoffs and generated AGENTS.md files.")
                WorkspaceEditor("Global project rules", text: $rules, code: true)
            }
            .padding(style.gaps.group)
        } foot: {
            SheetStatus(message, alert: failed)
            WorkspaceButton("Use Work Method Rules") { save(nil) }.disabled(model.terminalSettings.globalRulesOverride == nil)
            WorkspaceButton("Save Rules", role: .primary) { save(rules) }.disabled(rules == original)
        }
        .task { load() }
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
}
