@testable import ForeloopCore
import Foundation
import Testing

struct AgentLaunchPreviewTests {
    private let installed = CLIResolution(binaryPath: "/fixture/provider")

    @Test func aSpaceCannotEnforceEvenAnEmptyAllowList() {
        let profile = AgentProfile()
        let preview = AgentLaunchPreview(saved: profile, draft: AgentDraft(profile), resolution: installed)
        #expect(preview == .blocked(installed: true, model: .providerDefault, managed: [.permissions]))
    }

    @Test func onlySavedActiveProfilesCanBeInspected() {
        var saved = AgentProfile()
        var draft = AgentDraft(saved)
        #expect(AgentLaunchPreview(saved: nil, draft: draft, resolution: installed) == .needsSave)
        #expect(AgentLaunchPreview(saved: saved, draft: AgentDraft(), resolution: installed) == .needsSave)
        draft.budget = "20"
        #expect(AgentLaunchPreview(saved: saved, draft: draft, resolution: installed) == .needsSave)
        saved.archivedAt = .now
        #expect(AgentLaunchPreview(saved: saved, draft: AgentDraft(saved), resolution: installed) == .archived)
    }

    @Test(arguments: ChannelProvider.allCases)
    func managedSettingsStayLocal(_ provider: ChannelProvider) {
        var saved = AgentProfile()
        saved.platformID = provider.rawValue
        saved.role = "Review"
        saved.model = "review-2"
        saved.instructions = "Inspect the draft"
        saved.permissions.shell = true
        saved.permissions.writeFolders = ["Sources"]
        saved.budgetPercent = 12
        saved.contextFiles = ["One", "Two"]
        let preview = AgentLaunchPreview(saved: saved, draft: AgentDraft(saved), resolution: installed)
        #expect(preview == .blocked(installed: true, model: .managedOnly,
                                    managed: [.permissions, .folders(1), .budget(12), .role, .instructions, .context(2)]))
    }

    @Test func missingSpaceAndUnsupportedModelsDoNotFallBack() {
        var saved = AgentProfile()
        saved.model = "--invalid"
        #expect(AgentLaunchPreview(saved: saved, draft: AgentDraft(saved), resolution: nil)
                == .blocked(installed: false, model: .unsupported, managed: [.permissions]))
        saved.platformID = "custom"
        saved.model = "custom-2"
        #expect(AgentLaunchPreview(saved: saved, draft: AgentDraft(saved), resolution: installed)
                == .blocked(installed: true, model: .unsupported, managed: [.permissions]))
        saved.model = "default"
        #expect(AgentLaunchPreview(saved: saved, draft: AgentDraft(saved), resolution: CLIResolution(binaryPath: nil))
                == .blocked(installed: false, model: .providerDefault, managed: [.permissions]))
    }
}
