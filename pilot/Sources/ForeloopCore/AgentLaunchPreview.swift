/// A local comparison of saved settings with what a regular terminal Space can carry.
/// No launch command is produced. Even a profile with every permission off needs enforcement.
package enum AgentLaunchPreview: Equatable {
    case needsSave, archived
    case blocked(installed: Bool, model: Model, managed: [Setting])

    package enum Model: Equatable {
        case providerDefault, managedOnly, unsupported
    }

    package enum Setting: Equatable {
        case permissions, folders(Int), budget(Int), role, instructions, context(Int)
    }

    package init(saved: AgentProfile?, draft: AgentDraft, resolution: CLIResolution?) {
        guard let saved else { self = .needsSave; return }
        guard saved.archivedAt == nil else { self = .archived; return }
        guard draft.profile.id == saved.id, !draft.differs(from: saved) else { self = .needsSave; return }

        let model: Model
        if saved.model.isEmpty || saved.model == "default" {
            model = .providerDefault
        } else if ChannelProvider(rawValue: saved.platformID) != nil, ChannelProvider.isModelID(saved.model) {
            model = .managedOnly
        } else {
            model = .unsupported
        }

        var settings: [Setting] = [.permissions]
        if !saved.permissions.writeFolders.isEmpty { settings.append(.folders(saved.permissions.writeFolders.count)) }
        if let budget = saved.budgetPercent { settings.append(.budget(budget)) }
        if !saved.role.isEmpty { settings.append(.role) }
        if !saved.instructions.isEmpty { settings.append(.instructions) }
        if !saved.contextFiles.isEmpty { settings.append(.context(saved.contextFiles.count)) }
        self = .blocked(installed: resolution?.isInstalled == true, model: model, managed: settings)
    }
}
