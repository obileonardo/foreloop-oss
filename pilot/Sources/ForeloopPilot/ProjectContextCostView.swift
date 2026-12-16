import ForeloopCore
import SwiftUI

struct ProjectContextCostView: View {
    @ObservedObject var model: PilotModel
    let project: RegisteredProject
    let paths: [String]
    let style: WorkspaceStyle
    @State private var cost: ProjectContextCost?
    @State private var failed = false
    @State private var target: String
    @State private var comparisonWindows: [String: String] = [:]

    init(model: PilotModel, project: RegisteredProject, paths: [String], style: WorkspaceStyle) {
        self.model = model
        self.project = project
        self.paths = paths
        self.style = style
        _target = State(initialValue: model.activeSpaceID == "shell" ? "codex" : model.activeSpaceID)
    }

    private var platforms: [SpaceDefinition] {
        let defaults = SpaceDefinition.defaultEight.filter { $0.id != "shell" }
        let known = Set(defaults.map(\.id))
        return defaults + model.spaces.map(\.definition).filter { $0.id != "shell" && !known.contains($0.id) }
    }

    var body: some View {
        WorkspaceScroll {
            VStack(alignment: .leading, spacing: Gap.inside) {
                if let cost {
                    VStack(alignment: .leading, spacing: Gap.hair) {
                        Text(verbatim: "≈ " + InterfaceLanguage.format("%@ tokens", cost.estimatedTokens.formatted()))
                            .font(style.uiFont(.heading, weight: .semibold).monospacedDigit())
                            .accessibilityIdentifier("context.cost.estimate")
                        SheetNote(InterfaceLanguage.format("%@ files", cost.fileCount.formatted()) + " · " + InterfaceLanguage.format("%@ bytes", cost.byteCount.formatted()))
                    }
                    WorkspacePicker(label: "Compare with", selection: $target, options: platforms.map { .init(value: $0.id, title: $0.name) }, showsLabel: true, fills: true)
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        windowComparison(cost, at: timeline.date)
                    }
                    SheetNote("Estimated at four UTF-8 bytes per token. Actual counts vary by model and language.")
                    if !cost.omitted.isEmpty {
                        SheetSection("Omitted files") {
                            ForEach(Array(cost.omitted.enumerated()), id: \.offset) { item in
                                Text(verbatim: item.element).textSelection(.enabled)
                            }
                        }
                    }
                } else if failed {
                    SheetNote("The project folder could not be read.", alert: true)
                } else {
                    WorkspaceProgress(label: "Measuring context files")
                }
            }
            .font(style.uiFont(.text)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: paths) {
            cost = nil
            failed = false
            do {
                try await Task.sleep(for: .milliseconds(150))
                let result = try await Task.detached { [project, paths] in
                    try ProjectContextCost(project: project, paths: paths)
                }.value
                try Task.checkCancellation()
                cost = result
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @ViewBuilder private func windowComparison(_ cost: ProjectContextCost, at date: Date) -> some View {
        let reading = model.contextReading(for: target)
        let reported = reading?.isStale(at: date) == false ? reading?.windowTokens : nil
        let input = comparisonWindows[target] ?? ""
        let manual = Int(input).flatMap { $0 > 0 ? $0 : nil }
        VStack(alignment: .leading, spacing: Gap.close) {
            if let reported, reported > 0 {
                Text(verbatim: InterfaceLanguage.format("Reported window · %@ tokens", reported.formatted()))
            } else {
                SheetNote("Window size unavailable from this session.")
                WorkspaceField("Comparison window in tokens", text: Binding(
                    get: { comparisonWindows[target] ?? "" },
                    set: { comparisonWindows[target] = $0 }
                ))
                if !input.isEmpty && manual == nil {
                    SheetNote("Enter a positive whole number.", alert: true)
                }
            }
            if let share = cost.share(of: reported ?? manual) {
                let minimum = 0.0001
                let display = share > 0 && share < minimum
                    ? "<" + minimum.formatted(.percent.precision(.fractionLength(2)))
                    : share.formatted(.percent.precision(.fractionLength(0...2)))
                Text(verbatim: InterfaceLanguage.format("Estimated share · %@", display))
                    .fontWeight(.semibold).monospacedDigit()
            }
        }
    }
}
