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
        VStack(alignment: .leading, spacing: Gap.close) {
            HStack {
                FieldLabel(provider)
                Spacer()
                if !models.isEmpty { FieldLabel("Used by") }
            }
            WorkspaceSearchField("Find a saved model or agent", text: $search)
            if models.isEmpty {
                Text(InterfaceLanguage.text(search.isEmpty
                    ? "Enter a model above and save this agent to add it here." : "No matching models"))
                    .foregroundStyle(style.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(models) { entry in
                    let selected = current.trimmingCharacters(in: .whitespaces) == entry.name
                    Button { choose(entry.name) } label: {
                        HStack(spacing: Gap.inside) {
                            CapsaGlyph(icon: selected ? .done : .bot, style: style.look.icons, size: 14)
                                .foregroundStyle(selected ? style.collaborationInk : style.collaborationFill)
                                .frame(width: 22, height: 22)
                                .background(selected ? style.collaborationFill : style.collaborationFill.opacity(Light.faint))
                                .accessibilityHidden(true)
                            Text(verbatim: entry.name).font(style.uiFont(.text, weight: .semibold))
                                .lineLimit(2).truncationMode(.middle).layoutPriority(1)
                            Spacer(minLength: Gap.close)
                            Text(verbatim: entry.agents.joined(separator: ", "))
                                .foregroundStyle(style.secondary).lineLimit(2)
                        }
                        .padding(.horizontal, Gap.close).padding(.vertical, Gap.close).frame(maxWidth: .infinity, alignment: .leading)
                        .background(selected ? style.accent.opacity(Light.soft) : style.terminal)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(WorkspaceBareStyle())
                    .accessibilityLabel(entry.name)
                    .help(entry.name + " · " + entry.agents.joined(separator: ", "))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .font(style.uiFont(.text)).padding(Gap.inside)
        .overlay(Rectangle().strokeBorder(style.border))
    }
}
