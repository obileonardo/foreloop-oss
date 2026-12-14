import ForeloopCore
import SwiftUI

struct SavedModelsView: View {
    let profiles: [AgentProfile]
    let platform: String
    let provider: String
    let current: String
    let style: WorkspaceStyle
    let choose: (String) -> Void
    @State private var search = ""

    var body: some View {
        let models = SavedModel.list(profiles, platform: platform, matching: search)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                instrumentLabel(provider, style: style)
                Spacer()
                Text(InterfaceLanguage.text("Used by")).foregroundStyle(style.secondary)
            }
            TextField(InterfaceLanguage.text("Find a saved model or agent"), text: $search).workspaceField(style)
            if models.isEmpty {
                Text(InterfaceLanguage.text(search.isEmpty
                    ? "Enter a model above and save this agent to add it here." : "No matching models"))
                    .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(models) { entry in
                    let selected = current.trimmingCharacters(in: .whitespaces) == entry.name
                    Button { choose(entry.name) } label: {
                        HStack(spacing: 12) {
                            CapsaGlyph(icon: selected ? .done : .bot, style: style.look.icons, size: 14)
                                .foregroundStyle(selected ? style.collaborationInk : style.collaborationFill)
                                .frame(width: 22, height: 22)
                                .background(selected ? style.collaborationFill : style.collaborationFill.opacity(0.08))
                                .accessibilityHidden(true)
                            Text(verbatim: entry.name).font(style.uiFont(size: 13.5, weight: .semibold))
                                .lineLimit(2).truncationMode(.middle).layoutPriority(1)
                            Spacer(minLength: 6)
                            Text(verbatim: entry.agents.joined(separator: ", "))
                                .foregroundStyle(style.secondary).lineLimit(2)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? style.accent.opacity(0.12) : style.terminal)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).surfaceFocusRing(style)
                    .accessibilityLabel(entry.name)
                    .help(entry.name + " · " + entry.agents.joined(separator: ", "))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .font(style.uiFont(size: 12)).padding(12)
        .overlay(Rectangle().strokeBorder(style.border))
    }
}
